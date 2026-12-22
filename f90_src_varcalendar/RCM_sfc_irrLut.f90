program read_wrfout
!
! Variable-calendar version (f90_src_varcalendar) of f90_src/RCM_sfc_irrLut.f90, made by
! tools/make_varcalendar.py: for each year yeari..yearf, only the time steps inside the
! simulation period sim_start..sim_end of the grid ini (time_chunk, set_time_step).
! Change f90_src/RCM_sfc_irrLut.f90 and rerun tools/make_varcalendar.py rather than this file.
!
!
! RCM_sfc_irrLut — irrLut, irrigation water flux (1hr, hourly mean, kg m-2 s-1): the
! change over the hour of the Noah-MP accumulated irrigation water of the three methods,
! IRSIVOL (sprinkler, wrfvar of the header) + IRMIVOL (micro) + IRFIVOL (flood), in mm,
! divided by 3600 s. Needs Noah-MP irrigation (opt_irr > 0) and the three fields added
! to the wrfout files (iofields_filename: +:h:0:IRSIVOL,IRMIVOL,IRFIVOL); they are not
! in the history output by default. WRF has no land-use tiles: the grid-cell value.
!
! value of hour h = (sum at the end of the hour - sum at the start) / 3600, written at
! hh:30 with bounds hh:00-hh+1:00. Sea points (LANDMASK = 0) are missing.
!
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none

! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude, LANDMASK) ---

call read_geog

! --- Initialising grid and time counters
nz = 10
nzt = nz + 1
nhours = 24


! --- Main Processing Loops ---
allocate(wrfv2D(nlon,nlat))
allocate(lsm_a(nlon,nlat), lsm_b(nlon,nlat))
allocate(outvar_dbl(nlon,nlat), outvar_dbl_i(nlon,nlat))

it = 0
!
loop_year: do vc_year = yeari, yearf
  ! the part of the year inside sim_start..sim_end (nothing to do if none)
  if (.not. time_chunk(vc_year, 1, .true.)) cycle loop_year
  year = vc_year

  write(ayear, '(i4)') year
 !
!
  if(it == 0)then
    write(ayeari,'(i4)')year
    issh=0

  ! Compute time length and allocate time sensitive variables
    if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
    else
      days = days1
      mydays = 365
    endif

    allocate(ttime(ntime))
    allocate(bdtime(2, ntime))
    allocate(outvar_h(nlon, nlat, ntime))
  endif

  ! Loop over months
  ! Loop over the files of the chunk: set_time_step sets year, month, day, hour,
  ! ayear, amonth, aday, ahour and infile
  loop_hour: do vc_ifl = 1, vc_nfiles
    call set_time_step(vc_ifl)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read wrf var
!
        status=nf90_inq_varid(ncid,wrfvar,varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,wrfv2D,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'IRMIVOL',varid)
        call ncerror(status,'getting var id IRMIVOL in '//trim(infile))

        status=nf90_get_var(ncid,varid,lsm_a,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading IRMIVOL from '//trim(infile))

        status=nf90_inq_varid(ncid,'IRFIVOL',varid)
        call ncerror(status,'getting var id IRFIVOL in '//trim(infile))

        status=nf90_get_var(ncid,varid,lsm_b,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading IRFIVOL from '//trim(infile))

        outvar_dbl = real(wrfv2D,8) + real(lsm_a,8) + real(lsm_b,8)   ! accumulated irrigation water (mm), summed in double precision

        status = nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
        if(it == 0)then
          it=it+1
          outvar_dbl_i = outvar_dbl
          cycle loop_hour
        endif

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 0.5
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        call calc_flux

        outvar_dbl_i = outvar_dbl

      enddo loop_hour  ! end of the files of the chunk

  write(ayearf, '(i4)') year

  call write_output              ! one file per year (chunk)
enddo loop_year
!
contains
!
!----------------------------------------------------------------------------------------------------
!
subroutine calc_flux
! irrigation flux (kg m-2 s-1) of hour issh from the accumulated water; sea points missing
!
do ix=1,nlon
  do iy=1,nlat
    if (landmask(ix,iy) > 0.) then
      outvar_h(ix,iy,issh) = real((outvar_dbl(ix,iy) - outvar_dbl_i(ix,iy)) / 3600.d0)   ! mm per hour -> kg m-2 s-1 (difference in double)
    else
      outvar_h(ix,iy,issh) = huge_val
    endif
  enddo
enddo
!
end subroutine calc_flux
!
!----------------------------------------------------------------------------------------------------
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_range(ttime,ntime))//'.nc'
fnameout=trim(adjustl(outfile))

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
