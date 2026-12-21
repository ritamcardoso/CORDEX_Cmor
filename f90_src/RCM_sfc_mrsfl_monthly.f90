! Monthly version (one file per month) of RCM_sfc_mrsfl.f90, kept for reference;
! CORDEX-CMIP6 wants one file per year for 6hr data, which RCM_sfc_mrsfl.f90 writes.
program read_wrfout
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment
if (ostep < 1) ostep = wp_step       ! output step: outstep of the header (0 or missing: wp_step of the grid ini)

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 10
nzt = nz + 1
nhours = 24
!
!  Compute depth bounds
!
sdepth_bounds(1,1)=0.0
do is=1,nsoil-1
 sdepth_bounds(1,is+1)=sdepth_bounds(1,is)+sdepth(is)
enddo

sdepth_bounds(2,1)=0.1
do is=2,nsoil
 sdepth_bounds(2,is)=sdepth_bounds(2,is-1)+sdepth(is)
enddo

! Determine starting hour offset
ish = 0
if (yeari /= iniyear) then
    nyr = yeari - iniyear
    loop_year = iniyear
    do iyl = 1, nyr, 1
        if ((mod(loop_year, 4) == 0 .and. mod(loop_year, 100) /= 0) .or. mod(loop_year, 400) == 0) then
            yhours = 366 * nhours
        else
            yhours = 365 * nhours
        endif
        ish = ish + yhours
        loop_year = loop_year + 1
    enddo
endif

! Initial padding for start dates
amonthi = pad_int(imonth, 2)
adayi = pad_int(iday, 2)
ahouri = pad_int(ihour, 2)
if (ihour > 0) ish = ish + ihour - 1

! --- Main Processing Loops ---
allocate(outvar_h(nlon, nlat, nsoil))
allocate(wrfv3D(nlon, nlat, nsoil), smois(nlon,nlat,nsoil))

it = 0
do year = yeari, yearf,1

  write(ayear, '(i4)') year

  ! Compute time length and allocate time sensitive variables
  if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
  else
      days = days1
      mydays = 365
  endif
!  ntime = mydays * nhours

!  if (ihour > 0) then
!    nhours=nhours-ihour+1
!    ntime = ntime - ihour + 1
!  endif

  ! Loop over months
  do month = imonth, nmonths
!
    issh=0
    ndays=days(month)
    ntime = n_time_steps(year, month, month, ihour, ostep)
    allocate(ttime(ntime))
    allocate(bdtime(2, ntime))
    allocate(outvar_h_4d(nlon, nlat, nsoil, ntime))

    ndays = days(month)
    amonth = pad_int(month, 2)

    ! Loop over days
    do day = iday, ndays
      aday = pad_int(day, 2)

      ! Loop over hours
      loop_h: do hour = ihour, 23, ostep
        ahour = pad_int(hour, 2)

        filename = trim(dir_in)//trim(wrfile)//'_d0'//trim(dom)//'_'//ayear//'-'//amonth//'-'//aday//'_'//ahour//'_00_00'
        infile = trim(filename)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        status=nf90_inq_varid(ncid,'SMOIS',varid)
        call ncerror(status,'getting var id SMOIS in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,smois,(/xoffset,yoffset,1/),(/nlon,nlat,nsoil/),(/1,1,1/))
        call ncerror(status,'reading SMOIS from '//trim(infile))
        
        ! Read wrf var
        status = nf90_inq_varid(ncid, wrfvar, varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))
        
        status=nf90_get_var(ncid,varid,wrfv3D,(/xoffset,yoffset,1/),(/nlon,nlat,nsoil/),(/1,1,1/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))

        status = nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
! Compute variable
!
        wrfv3D=smois-wrfv3D
!
        call calc_mrsfl

        issh = issh + 1

        bdtime(1, issh) = hours_since_ini(year, month, day, hour)

        bdtime(2, issh) = bdtime(1, issh) + ostep

        ttime(issh) = float(bdtime(1, issh))

        outvar_h_4d(:,:,:,issh)=outvar_h(:,:,:)

      enddo loop_h    ! end hour
!
      ihour=0
      nhours=24
!
    enddo             ! end day

  ! Write monthly output using shared subroutine
    write(ayearf, '(i4)') year
    write(ayeari, '(i4)') year

    call write_output
    iday = 1
  enddo               ! end month

  imonth = 1
enddo

contains
!----------------------------------------------------------------------------------------------------------------------
!
subroutine calc_mrsfl
use datvar_s
!
do ix=1,nlon
  do iy=1,nlat
    if(landmask(ix,iy)>0.)then
      do is=1,nsoil
        outvar_h(ix,iy,is)=(sdepth(is)*wrfv3D(ix,iy,is))*1000.
      enddo
    else
      outvar_h(ix,iy,:)=huge_val
    endif
  enddo
enddo
!
end subroutine calc_mrsfl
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

write(freq,'(i0,a)') ostep, 'hr'
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_label(ttime(1),ttime(ntime)))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h_4d = outvar_h_4d * factor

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
call write_netcdf_rtime_soil(outvar_h_4d, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h_4d)

end subroutine write_output


end program read_wrfout
