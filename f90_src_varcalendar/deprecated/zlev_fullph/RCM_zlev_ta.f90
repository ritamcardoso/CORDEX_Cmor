program read_wrfout
!
! Variable-calendar version (f90_src_varcalendar) of f90_src/RCM_zlev_ta.f90, made by
! tools/make_varcalendar.py: for each year yeari..yearf, only the time steps inside the
! simulation period sim_start..sim_end of the grid ini (time_chunk, set_time_step).
! Change f90_src/RCM_zlev_ta.f90 and rerun tools/make_varcalendar.py rather than this file.
!
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use vert_interp_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 20
nzt = nz + 1
nhours = 24


! --- Main Processing Loops ---
allocate(outvar(nlon, nlat))
allocate(zhgt(nlon, nlat, nz))
allocate(wrfv3d(nlon, nlat, nz))
allocate(hgt(nlon, nlat))

it = 0
do vc_year = yeari, yearf
  ! the part of the year inside sim_start..sim_end (nothing to do if none)
  if (.not. time_chunk(vc_year, 1, .false.)) cycle
  year = vc_year

  write(ayear, '(i4)') year
  issh = 0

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

  ! Loop over months
  ! Loop over the files of the chunk: set_time_step sets year, month, day, hour,
  ! ayear, amonth, aday, ahour and infile
  loop_h: do vc_ifl = 1, vc_nfiles
    call set_time_step(vc_ifl)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read Terrain Height once
        if (it == 0) then
            it = it + 1

            status = nf90_inq_varid(ncid, 'HGT', varid)
            call ncerror(status,'getting var id HGT in '//trim(infile))

            status = nf90_get_var(ncid, varid, hgt, (/xoffset, yoffset/), (/nlon, nlat/))
            call ncerror(status,'reading HGT from '//trim(infile))
        endif

        ! Read Geopotential for Height Calculation

        allocate(ph(nlon, nlat, nzt), phb(nlon, nlat, nzt), phi(nlon, nlat, nzt))

        status = nf90_inq_varid(ncid, 'PH', varid)
        call ncerror(status,'getting var id PH in '//trim(infile))

        status = nf90_get_var(ncid, varid, ph, (/xoffset, yoffset, 1/), (/nlon, nlat, nzt/))
        call ncerror(status,'reading PH from '//trim(infile))

        status = nf90_inq_varid(ncid, 'PHB', varid)
        call ncerror(status,'getting var id PHB in '//trim(infile))

        status = nf90_get_var(ncid, varid, phb, (/xoffset, yoffset, 1/), (/nlon, nlat, nzt/))
        call ncerror(status,'reading PHB from '//trim(infile))

        phi = (ph + phb) / g

        ! Calculate height above the surface

        do iz = 1, nz
            zhgt(:, :, iz) = ((phi(:, :, iz) + phi(:, :, iz+1)) / 2.) - hgt(:, :)
        enddo
        deallocate(ph, phb, phi)

        ! levels bracketing heightl at every point (map), and the levels the interpolation
        ! needs: zlev_k1..zlev_k2, the only levels of the variable that are read
        call zlev_map(zhgt, heightl)

        ! Read Pressure and Target Variable

        allocate(p(nlon, nlat, nz), pb(nlon, nlat, nz), press(nlon, nlat, nz))

        status = nf90_inq_varid(ncid, 'P', varid)
        call ncerror(status,'getting var id P in '//trim(infile))

        status = nf90_get_var(ncid, varid, p(:,:,zlev_k1:zlev_k2), (/xoffset, yoffset, zlev_k1/), (/nlon, nlat, zlev_nk/))
        call ncerror(status,'reading P from '//trim(infile))

        status = nf90_inq_varid(ncid, 'PB', varid)
        call ncerror(status,'getting var id PB in '//trim(infile))

        status = nf90_get_var(ncid, varid, pb(:,:,zlev_k1:zlev_k2), (/xoffset, yoffset, zlev_k1/), (/nlon, nlat, zlev_nk/))
        call ncerror(status,'reading PB from '//trim(infile))

        press(:,:,zlev_k1:zlev_k2) = p(:,:,zlev_k1:zlev_k2) + pb(:,:,zlev_k1:zlev_k2)

        deallocate(p, pb)

        ! Read wrf var
        status = nf90_inq_varid(ncid, wrfvar, varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))

        status = nf90_get_var(ncid, varid, wrfv3d(:,:,zlev_k1:zlev_k2), (/xoffset, yoffset, zlev_k1/), (/nlon, nlat, zlev_nk/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))

        status = nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))

        ! Convert to Potential Temperature

        wrfv3d(:,:,zlev_k1:zlev_k2) = (wrfv3d(:,:,zlev_k1:zlev_k2) + 300.) * (press(:,:,zlev_k1:zlev_k2) / pconst)**rcp

        deallocate(press)

        ! Interpolate to specific height 'heightl'

        call calc_zlev

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 1
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        outvar_h(:, :, issh) = outvar(:, :)

      enddo loop_h    ! end of the files of the chunk

  ! Write annual output using shared subroutine
  write(ayearf, '(i4)') year
  write(ayeari, '(i4)') year

  call write_output

enddo

contains
!
!----------------------------------------------------------------------------------------------------
!
subroutine calc_zlev
use datvar_s        
! Interpolates the variable to the target height 'heightl' 
!real, parameter :: huge_val = 1.0e20

outvar = huge_val

do isy = 1, nlat
  do isx = 1, nlon
    iz = zlev_k(isx, isy)      ! zlev_map: zhgt(iz) < heightl <= zhgt(iz+1); 0 = missing
    if (iz > 0) then

        slope = (wrfv3d(isx, isy, iz+1) - wrfv3d(isx, isy, iz)) / &
                (zhgt(isx, isy, iz+1) - zhgt(isx, isy, iz))
        outvar(isx, isy) = wrfv3d(isx, isy, iz) + (heightl - zhgt(isx, isy, iz)) * slope

    endif
  enddo
enddo
!
end subroutine calc_zlev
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

if (factor /= 0.) outvar_h = outvar_h * factor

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
